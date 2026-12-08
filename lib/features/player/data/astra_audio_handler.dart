import 'dart:async';
import 'dart:math';

import 'package:astramusic/core/platform/audio_player_service.dart';
import 'package:astramusic/features/player/data/latest_seek_coordinator.dart';
import 'package:astramusic/features/player/data/queue_load_strategy.dart';
import 'package:astramusic/features/player/data/serial_command_queue.dart';
import 'package:astramusic/features/player/domain/interruption_policy.dart';
import 'package:astramusic/features/player/domain/manual_queue_order.dart';
import 'package:astramusic/features/player/domain/queue_rules.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as path_utils;

class HandlerPlaybackFailure {
  const HandlerPlaybackFailure({required this.item, required this.message});

  final MediaItem item;
  final String message;
}

class AstraAudioHandler extends BaseAudioHandler with SeekHandler {
  AstraAudioHandler({
    AudioPlayer? player,
    this._queueLoadStrategy = const SetAudioSourcesQueueLoadStrategy(),
    Random? shuffleRandom,
  }) : _player = player ?? AudioPlayer(handleInterruptions: false),
       _queueOrder = ManualQueueOrder([], random: shuffleRandom) {
    _lastObservedSpeed = _player.speed;
    _seekCoordinator = LatestSeekCoordinator(
      (position) => _commands.run(() => _executeSeek(position)),
      canExecute: () => !_queueOrder.isEmpty,
      onDiscarded: (count) {
        if (kDebugMode) {
          debugPrint('AstraMusic seek: $count solicitudes descartadas.');
        }
      },
    );
    _playerSubscriptions
      ..add(
        _player.playbackEventStream.listen(
          _broadcastPlaybackState,
          onError: (Object error, StackTrace stackTrace) {
            _scheduleFailure(_messageFor(error));
          },
        ),
      )
      ..add(
        _player.errorStream.listen((error) {
          _scheduleFailure(
            error.message ?? 'No fue posible reproducir el archivo.',
            code: error.code,
          );
        }, onError: _handleStreamError),
      )
      ..add(
        _player.durationStream.listen(
          _updateDuration,
          onError: _handleStreamError,
        ),
      )
      ..add(
        _player.currentIndexStream.listen((_) {
          if (!_mutatingQueue) _publishQueueAndCurrent();
        }, onError: _handleStreamError),
      )
      ..add(
        _player.sequenceStateStream.listen((_) {
          if (!_mutatingQueue) _publishQueueAndCurrent();
        }, onError: _handleStreamError),
      )
      ..add(
        _player.speedStream.listen(
          _handleSpeedChange,
          onError: _handleStreamError,
        ),
      )
      ..add(
        _player.processingStateStream.listen((state) {
          _watchLoadingState(state);
          if (state == ProcessingState.completed) {
            _scheduleCommand(_resetAtQueueEnd);
          }
        }, onError: _handleStreamError),
      );
  }

  final AudioPlayer _player;
  final SerialCommandQueue _commands = SerialCommandQueue();
  final QueueLoadStrategy _queueLoadStrategy;
  final ManualQueueOrder<MediaItem> _queueOrder;
  final InterruptionPolicy _interruptionPolicy = InterruptionPolicy();
  late final LatestSeekCoordinator _seekCoordinator;
  final Set<int> _failedIndices = {};
  final List<StreamSubscription<dynamic>> _playerSubscriptions = [];
  final _failureController =
      StreamController<HandlerPlaybackFailure>.broadcast();
  bool _mutatingQueue = false;
  bool _playRequested = false;
  bool _resettingAtEnd = false;
  Timer? _loadingTimer;
  late double _lastObservedSpeed;
  double? _lastUnexpectedPublishedSpeed;

  Stream<Duration> get positionStream => _player.positionStream;
  Duration get currentPosition => _player.position;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<double> get volumeStream => _player.volumeStream;
  Stream<HandlerPlaybackFailure> get failureStream => _failureController.stream;
  List<MediaItem> get originalQueue => List.unmodifiable(_queueOrder.original);

  Future<void> configureAudioSession() => _commands.run(_configureAudioSession);

  Future<void> _configureAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _playerSubscriptions
      ..add(
        session.interruptionEventStream.listen(
          (event) => _scheduleCommand(() => _handleInterruption(event)),
          onError: _handleStreamError,
        ),
      )
      ..add(
        session.becomingNoisyEventStream.listen((_) {
          if (shouldPauseForBecomingNoisy(isPlaying: _player.playing)) {
            _scheduleCommand(_pauseForInterruption);
          }
        }, onError: _handleStreamError),
      );
  }

  Future<void> setVolume(double volume) =>
      _commands.run(() => _player.setVolume(volume.clamp(0.0, 1.0)));

  Future<void> loadQueue(List<MediaItem> items, {int startIndex = 0}) =>
      _commands.run(() => _loadQueue(items, startIndex: startIndex));

  Future<void> _loadQueue(List<MediaItem> items, {int startIndex = 0}) async {
    if (items.isEmpty) {
      await _clearQueue();
      return;
    }
    if (startIndex < 0 || startIndex >= items.length) {
      throw RangeError.range(startIndex, 0, items.length - 1, 'startIndex');
    }

    _playRequested = false;
    _failedIndices.clear();
    _mutatingQueue = true;
    _queueOrder
      ..clear()
      ..addAll(items);
    queue.add(List.unmodifiable(items));
    mediaItem.add(items[startIndex]);
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.loading,
        playing: false,
        controls: _controls(false),
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {MediaAction.seek},
        updatePosition: Duration.zero,
        queueIndex: startIndex,
        shuffleMode: AudioServiceShuffleMode.none,
      ),
    );

    try {
      await _loadPlayerQueue(startIndex: startIndex);
      _publishQueueAndCurrent();
      _broadcastPlaybackState(_player.playbackEvent);
    } on PlayerException catch (error) {
      await _handleFailure(
        startIndex,
        error.message ?? 'El formato del archivo no es compatible.',
        code: error.code,
      );
    } on PlayerInterruptedException catch (error) {
      final message = error.message ?? 'La carga de la cola fue interrumpida.';
      _broadcastError(message);
      throw AudioPlayerException(message);
    } catch (error) {
      final message = _messageFor(error);
      _broadcastError(message);
      throw AudioPlayerException(message);
    } finally {
      _mutatingQueue = false;
      _publishQueueAndCurrent();
    }
  }

  @override
  Future<void> play() => _commands.run(_play);

  Future<void> _play() async {
    if (_queueOrder.isEmpty) return;
    _playRequested = true;
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero, index: _player.currentIndex ?? 0);
    }
    _startPlayer();
  }

  @override
  Future<void> pause() => _commands.run(_pause);

  Future<void> _pause() async {
    _playRequested = false;
    _interruptionPolicy.userPaused();
    await _player.pause();
  }

  @override
  Future<void> stop() => _commands.run(_stop);

  Future<void> _stop() async {
    _playRequested = false;
    await _player.stop();
  }

  @override
  Future<void> onTaskRemoved() => stop();

  Future<void> dispose() => _commands.close(_disposeResources);

  @override
  Future<void> seek(Duration position) {
    if (kDebugMode) {
      debugPrint(
        'AstraMusic seek solicitado: ${position.inMilliseconds} ms, '
        '${DateTime.now().toIso8601String()}.',
      );
    }
    return _seekCoordinator.request(position);
  }

  @override
  Future<void> skipToNext() => _commands.run(_skipToNext);

  Future<void> _skipToNext() async {
    final nextIndex = _player.nextIndex;
    if (nextIndex != null) {
      await _player.seek(Duration.zero, index: nextIndex);
    }
  }

  @override
  Future<void> skipToPrevious() => _commands.run(_skipToPrevious);

  Future<void> _skipToPrevious() async {
    final decision = decidePrevious(
      position: _player.position,
      previousIndex: _player.previousIndex,
    );
    switch (decision.action) {
      case PreviousAction.restartCurrent:
        await _player.seek(Duration.zero);
      case PreviousAction.goToPrevious:
        await _player.seek(Duration.zero, index: decision.targetIndex);
    }
  }

  @override
  Future<void> skipToQueueItem(int index) =>
      _commands.run(() => _skipToQueueItem(index));

  Future<void> _skipToQueueItem(int index) async {
    if (index < 0 || index >= _queueOrder.length) return;
    await _player.seek(Duration.zero, index: index);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) =>
      _commands.run(() => _setShuffleMode(shuffleMode));

  Future<void> _setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enabled = shuffleMode == AudioServiceShuffleMode.all;
    if (_queueOrder.isEmpty || enabled == _queueOrder.shuffleEnabled) {
      playbackState.add(playbackState.value.copyWith(shuffleMode: shuffleMode));
      return;
    }

    final currentIndex = _player.currentIndex ?? 0;
    final currentPosition = _player.position;
    final wasPlaying = _player.playing;
    final newIndex = _queueOrder.setShuffle(
      enabled: enabled,
      currentIndex: currentIndex,
    );

    _mutatingQueue = true;
    try {
      _failedIndices.clear();
      await _loadPlayerQueue(
        startIndex: newIndex,
        initialPosition: currentPosition,
      );
      if (wasPlaying && !_player.playing) _startPlayer();
      if (!wasPlaying && _player.playing) await _player.pause();
      playbackState.add(playbackState.value.copyWith(shuffleMode: shuffleMode));
    } catch (error) {
      final rollbackIndex = _queueOrder.setShuffle(
        enabled: !enabled,
        currentIndex: newIndex,
      );
      try {
        await _loadPlayerQueue(
          startIndex: rollbackIndex,
          initialPosition: currentPosition,
        );
        if (wasPlaying && !_player.playing) _startPlayer();
      } catch (_) {
        // El error original describe mejor la operación que falló.
      }
      throw AudioPlayerException(
        'No fue posible cambiar el modo aleatorio: ${_messageFor(error)}',
      );
    } finally {
      _mutatingQueue = false;
      _publishQueueAndCurrent();
      _broadcastPlaybackState(_player.playbackEvent);
    }
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      _commands.run(() => _setRepeatMode(repeatMode));

  Future<void> _setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final loopMode = switch (repeatMode) {
      AudioServiceRepeatMode.none => LoopMode.off,
      AudioServiceRepeatMode.one => LoopMode.one,
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group => LoopMode.all,
    };
    await _player.setLoopMode(loopMode);
    playbackState.add(playbackState.value.copyWith(repeatMode: repeatMode));
  }

  @override
  Future<void> addQueueItem(MediaItem mediaItem) => _mutateQueue(() async {
    await _player.addAudioSource(_itemToSource(mediaItem));
    _queueOrder.add(mediaItem);
  });

  @override
  Future<void> addQueueItems(List<MediaItem> mediaItems) =>
      _mutateQueue(() async {
        if (mediaItems.isEmpty) return;
        await _player.addAudioSources(
          mediaItems.map(_itemToSource).toList(growable: false),
        );
        _queueOrder.addAll(mediaItems);
      });

  @override
  Future<void> insertQueueItem(int index, MediaItem mediaItem) =>
      _mutateQueue(() async {
        final safeIndex = index.clamp(0, _queueOrder.length);
        await _player.insertAudioSource(safeIndex, _itemToSource(mediaItem));
        _queueOrder.insertAt(safeIndex, mediaItem);
        _failedIndices.clear();
      });

  Future<void> addToRow(List<MediaItem> items) => _mutateQueue(() async {
    if (items.isEmpty) return;
    final currentIndex = _player.currentIndex;
    final position = _player.position;
    final wasPlaying = _player.playing;
    final index = _queueOrder.rowInsertionIndex(currentIndex);
    try {
      // media_kit no conserva el orden al insertar varias fuentes en medio.
      for (var offset = 0; offset < items.length; offset++) {
        final end = _queueOrder.length + offset;
        final target = index + offset;
        await _player.addAudioSource(_itemToSource(items[offset]));
        if (end != target) await _player.moveAudioSource(end, target);
      }
    } catch (error) {
      try {
        if (_queueOrder.isEmpty) {
          await _player.clearAudioSources();
        } else {
          await _loadPlayerQueue(
            startIndex: currentIndex ?? 0,
            initialPosition: position,
          );
          if (wasPlaying && !_player.playing) _startPlayer();
        }
      } catch (rollbackError) {
        throw AudioPlayerException(
          'No fue posible añadir a la fila: ${_messageFor(error)}. '
          'Tampoco se pudo restaurar la cola: ${_messageFor(rollbackError)}',
        );
      }
      rethrow;
    }
    _queueOrder.insertRow(index, items);
    _failedIndices.clear();
  });

  @override
  Future<void> updateQueue(List<MediaItem> queue) async {
    if (queue.isEmpty) {
      await _commands.run(_clearQueue);
      return;
    }
    await loadQueue(queue);
  }

  Future<void> _clearQueue() => _performQueueMutation(() async {
    _playRequested = false;
    await _player.stop();
    await _player.clearAudioSources();
    _queueOrder.clear();
    _failedIndices.clear();
  });

  @override
  Future<void> updateMediaItem(MediaItem mediaItem) =>
      _commands.run(() => _updateMediaItem(mediaItem));

  Future<void> _updateMediaItem(MediaItem mediaItem) async {
    final index = _queueOrder.indexWhere(
      (candidate) => candidate.id == mediaItem.id,
    );
    if (index == -1) return;
    _queueOrder.replaceAt(index, mediaItem);
    _publishQueueAndCurrent();
  }

  @override
  Future<void> removeQueueItem(MediaItem mediaItem) => _commands.run(() async {
    final index = queue.value.indexOf(mediaItem);
    if (index == -1) return;
    await _performQueueMutation(() async {
      await _player.removeAudioSourceAt(index);
      _queueOrder.removeAt(index);
      _reindexFailedAfterRemoval(index);
    });
  });

  @override
  Future<void> removeQueueItemAt(int index) => _mutateQueue(() async {
    if (index < 0 || index >= _queueOrder.length) return;
    await _player.removeAudioSourceAt(index);
    _queueOrder.removeAt(index);
    _reindexFailedAfterRemoval(index);
  });

  Future<void> moveQueueItem(int oldIndex, int newIndex) =>
      _mutateQueue(() async {
        if (oldIndex < 0 ||
            oldIndex >= _queueOrder.length ||
            newIndex < 0 ||
            newIndex >= _queueOrder.length ||
            oldIndex == newIndex) {
          return;
        }
        await _player.moveAudioSource(oldIndex, newIndex);
        _queueOrder.move(oldIndex, newIndex);
        _failedIndices.clear();
      });

  Future<void> _mutateQueue(Future<void> Function() mutation) =>
      _commands.run(() => _performQueueMutation(mutation));

  Future<void> _performQueueMutation(Future<void> Function() mutation) async {
    _mutatingQueue = true;
    try {
      await mutation();
    } finally {
      _mutatingQueue = false;
      _publishQueueAndCurrent();
      _broadcastPlaybackState(_player.playbackEvent);
    }
  }

  Future<Duration?> _loadPlayerQueue({
    required int startIndex,
    Duration initialPosition = Duration.zero,
  }) {
    return _queueLoadStrategy.load(
      _player,
      _queueOrder.playback.map(_itemToSource).toList(growable: false),
      startIndex: startIndex,
      initialPosition: initialPosition,
    );
  }

  AudioSource _itemToSource(MediaItem item) =>
      AudioSource.uri(_sourceUri(item.id), tag: item);

  Uri _sourceUri(String source) {
    if (path_utils.isAbsolute(source)) return Uri.file(source);
    final uri = Uri.tryParse(source);
    if (uri != null && uri.hasScheme) return uri;
    return Uri.file(source);
  }

  void _publishQueueAndCurrent() {
    final current = _player.currentIndex;
    if (!_mutatingQueue && current != null && current >= 0) {
      _queueOrder.consumeRowThrough(current);
    }
    queue.add(List.unmodifiable(_queueOrder.playback));
    mediaItem.add(
      current != null && current >= 0 && current < _queueOrder.length
          ? _queueOrder[current]
          : null,
    );
    playbackState.add(playbackState.value.copyWith(queueIndex: current));
  }

  void _broadcastPlaybackState(PlaybackEvent event) {
    final hasQueue = !_queueOrder.isEmpty;
    final playing = _player.playing;
    final speed = _player.speed;
    if (kDebugMode && speed != 1.0) {
      if (_lastUnexpectedPublishedSpeed != speed) {
        debugPrint(
          'AstraMusic PlaybackState publicó velocidad inesperada: $speed.',
        );
        _lastUnexpectedPublishedSpeed = speed;
      }
    } else {
      _lastUnexpectedPublishedSpeed = null;
    }
    playbackState.add(
      playbackState.value.copyWith(
        controls: hasQueue ? _controls(playing) : const [],
        systemActions: hasQueue ? const {MediaAction.seek} : const {},
        androidCompactActionIndices: hasQueue ? const [0, 1, 2] : const [],
        processingState: _processingState(_player.processingState),
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: speed,
        queueIndex: _player.currentIndex,
      ),
    );
  }

  List<MediaControl> _controls(bool playing) => [
    MediaControl.skipToPrevious,
    if (playing) MediaControl.pause else MediaControl.play,
    MediaControl.skipToNext,
  ];

  void _scheduleFailure(String message, {int? code}) {
    final failedIndex = _player.currentIndex;
    if (failedIndex == null) {
      _broadcastError(message, code: code);
      return;
    }
    _scheduleCommand(
      () => _handleFailure(failedIndex, message, code: code),
      onError: (error) => _broadcastError(_messageFor(error)),
    );
  }

  Future<void> _handleFailure(
    int failedIndex,
    String message, {
    int? code,
  }) async {
    if (failedIndex < 0 || failedIndex >= _queueOrder.length) {
      _broadcastError(message, code: code);
      return;
    }

    final firstFailure = _failedIndices.add(failedIndex);
    if (!firstFailure && _player.currentIndex != failedIndex) return;
    if (firstFailure) {
      _failureController.add(
        HandlerPlaybackFailure(
          item: _queueOrder[failedIndex],
          message: message,
        ),
      );
    }
    _broadcastError(message, code: code);

    final nextIndex = nextUnfailedIndex(
      currentIndex: failedIndex,
      effectiveIndices: List.generate(_queueOrder.length, (index) => index),
      failedIndices: _failedIndices,
    );
    if (nextIndex == null) {
      _playRequested = false;
      await _player.pause();
      _broadcastError(
        'No fue posible reproducir ninguna canción de la cola.',
        code: code,
      );
      return;
    }

    await _player.seek(Duration.zero, index: nextIndex);
    if (_playRequested) _startPlayer();
    _broadcastPlaybackState(_player.playbackEvent);
  }

  void _startPlayer() {
    unawaited(
      _player.play().catchError((Object error, StackTrace stackTrace) {
        final message = _messageFor(error);
        if (message.contains('ForegroundServiceStartNotAllowedException')) {
          _broadcastNonFatalError(
            'Android impidió iniciar la reproducción en segundo plano. '
            'Abre AstraMusic e inténtalo de nuevo.',
          );
          return;
        }
        _scheduleFailure(message);
      }),
    );
  }

  Future<void> _pauseForInterruption() async {
    _playRequested = false;
    await _player.pause();
  }

  Future<void> _handleInterruption(AudioInterruptionEvent event) async {
    final kind = switch (event.type) {
      AudioInterruptionType.duck => InterruptionKind.duck,
      AudioInterruptionType.pause => InterruptionKind.transient,
      AudioInterruptionType.unknown => InterruptionKind.permanent,
    };
    final decision = event.begin
        ? _interruptionPolicy.begin(
            kind,
            isPlaying: _player.playing,
            volume: _player.volume,
          )
        : _interruptionPolicy.end(kind);
    if (decision.pause) await _pauseForInterruption();
    if (decision.volume case final volume?) {
      await _player.setVolume(volume.clamp(0.0, 1.0));
    }
    if (decision.resume) {
      _playRequested = true;
      _startPlayer();
    }
  }

  void _scheduleCommand(
    Future<void> Function() command, {
    void Function(Object error)? onError,
  }) {
    unawaited(
      _commands.run(command).catchError((Object error, StackTrace stackTrace) {
        if (onError case final callback?) callback(error);
      }),
    );
  }

  Future<void> _disposeResources() async {
    _loadingTimer?.cancel();
    _loadingTimer = null;

    Object? firstError;
    StackTrace? firstStackTrace;
    Future<void> release(Future<void> Function() action) async {
      try {
        await action();
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }

    for (final subscription in _playerSubscriptions) {
      await release(subscription.cancel);
    }
    _playerSubscriptions.clear();
    await release(_player.stop);
    await release(_player.dispose);
    await release(_failureController.close);

    if (firstError case final error?) {
      Error.throwWithStackTrace(error, firstStackTrace!);
    }
  }

  void _watchLoadingState(ProcessingState state) {
    _loadingTimer?.cancel();
    _loadingTimer = null;
    if (state != ProcessingState.loading &&
        state != ProcessingState.buffering) {
      return;
    }
    _loadingTimer = Timer(const Duration(seconds: 10), () {
      if (_player.processingState == ProcessingState.loading ||
          _player.processingState == ProcessingState.buffering) {
        _broadcastNonFatalError(
          'La reproducción está tardando demasiado. Puedes reintentar o '
          'cambiar de canción.',
          restoreControls: true,
        );
      }
    });
  }

  void _broadcastNonFatalError(String message, {bool restoreControls = false}) {
    playbackState.add(
      playbackState.value.copyWith(
        processingState: restoreControls
            ? AudioProcessingState.ready
            : playbackState.value.processingState,
        playing: restoreControls ? false : playbackState.value.playing,
        errorMessage: message,
        controls: _queueOrder.isEmpty ? const [] : _controls(_player.playing),
      ),
    );
  }

  void _broadcastError(String message, {int? code}) {
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.error,
        playing: false,
        controls: _queueOrder.isEmpty ? const [] : _controls(false),
        androidCompactActionIndices: _queueOrder.isEmpty
            ? const []
            : const [0, 1, 2],
        systemActions: _queueOrder.isEmpty
            ? const {}
            : const {MediaAction.seek},
        errorCode: code ?? -1,
        errorMessage: message,
        queueIndex: _player.currentIndex,
      ),
    );
  }

  Future<void> _resetAtQueueEnd() async {
    if (_resettingAtEnd ||
        _player.loopMode != LoopMode.off ||
        _queueOrder.isEmpty) {
      return;
    }
    _resettingAtEnd = true;
    try {
      _playRequested = false;
      await _player.pause();
      await _player.seek(Duration.zero, index: 0);
      _broadcastPlaybackState(_player.playbackEvent);
    } finally {
      _resettingAtEnd = false;
    }
  }

  void _updateDuration(Duration? duration) {
    final current = _player.currentIndex;
    if (current == null || current < 0 || current >= _queueOrder.length) return;
    final item = _queueOrder[current];
    if (duration == null || item.duration == duration) return;
    _queueOrder.replaceAt(current, item.copyWith(duration: duration));
    _publishQueueAndCurrent();
  }

  void _reindexFailedAfterRemoval(int removedIndex) {
    final reindexed = <int>{};
    for (final index in _failedIndices) {
      if (index < removedIndex) reindexed.add(index);
      if (index > removedIndex) reindexed.add(index - 1);
    }
    _failedIndices
      ..clear()
      ..addAll(reindexed);
  }

  void _handleStreamError(Object error, StackTrace stackTrace) {
    _broadcastError(_messageFor(error));
  }

  Future<void> _executeSeek(Duration requestedPosition) async {
    final duration = _player.duration ?? mediaItem.value?.duration;
    final position = clampSeekPosition(requestedPosition, duration);
    final stopwatch = Stopwatch()..start();
    try {
      await _player.seek(position);
      _broadcastPlaybackState(_player.playbackEvent);
    } finally {
      stopwatch.stop();
      if (kDebugMode) {
        debugPrint(
          'AstraMusic seek ejecutado: ${position.inMilliseconds} ms en '
          '${stopwatch.elapsedMilliseconds} ms; estado '
          '${_player.processingState.name}, playing=${_player.playing}.',
        );
      }
    }
  }

  void _handleSpeedChange(double speed) {
    if (speed == _lastObservedSpeed) return;
    if (kDebugMode) {
      debugPrint('AstraMusic velocidad cambió: $_lastObservedSpeed -> $speed.');
    }
    _lastObservedSpeed = speed;
  }

  AudioProcessingState _processingState(ProcessingState state) {
    return switch (state) {
      ProcessingState.idle => AudioProcessingState.idle,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    };
  }

  String _messageFor(Object error) {
    final message = error.toString();
    return message.isEmpty ? 'No fue posible cargar el archivo.' : message;
  }
}
